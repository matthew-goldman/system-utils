#!/bin/bash

echo "Checking for Updates..."

REPOCOUNT=$(( $( yum repolist  | wc -l ) - 1 ))

if [ "$(yum check-update  --refresh | wc -l)" -gt "$REPOCOUNT" ] ; then

  NEWKERNEL_VERSION=$(  yum check-update | grep kernel.x86_64 |  awk '{print $2}' )

  if [ -n "$NEWKERNEL_VERSION" ] ; then

    echo "Kernel $NEWKERNEL_VERSION to be installed"
    MPT3SAS_VERSION=$( echo "$NEWKERNEL_VERSION" | sed 's/-/~/g' | rev | cut -d '.' -f 2- | rev)
    RPM_URL="https://cbs.centos.org/kojifiles/packages/kmod-mpt3sas/${MPT3SAS_VERSION}/1.el9s/x86_64/kmod-mpt3sas-${MPT3SAS_VERSION}-1.el9s.x86_64.rpm"
    echo "Checking if kmod-mpt3sas is available"

    if ! curl --head --silent --fail "$RPM_URL" 2> /dev/null 1> /dev/null ; then
      echo "kmod-mpt3sas-${MPT3SAS_VERSION} is not available! Bailing!"
      exit 1
    else
      echo "kmod-mpt3sas-${MPT3SAS_VERSION} is available. Continuing."
    fi

    echo "Running an update"
    if yum -yq --nobest update ; then
      echo "Installing kmod-mpt3sas-${MPT3SAS_VERSION}-1.el9s"
      if yum -yq install "$RPM_URL"; then
        echo "kmod-mpt3sas-${MPT3SAS_VERSION}-1.el9s installed successfully!"
        printf "\n\nUpdate Complete!\n\n"
      else
        echo "kmod-mpt3sas-${MPT3SAS_VERSION}-1.el9s install FAILED!"
        exit 2
      fi
    else
      echo "YUM UPDATE FAILED!"
      exit 3
    fi

  else
    echo "No new kernel found. Running the update."
    if yum -yq update ; then
      printf "\n\nUpdate Complete!\n\n"
    else
      printf "\n\nSOMETHING WENT WRONG!\n\n"
    fi
  fi

else
  echo "No Updates available."
fi
